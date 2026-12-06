--!strict
-- Tiered pixel-art Level Frame decorator (Line A: Phantom Heritage default).
-- Lv 1-9: borderless clean dark slot (no ornate frame).
-- Lv 10-60: stepped metallic corner shields escalating in color & trim.
-- Lv 70: Stand Arrow top crest | Lv 80: Upgraded Winged Stand Arrow crest.
-- Lv 90: Requiem Arrow with Rhinoceros Beetle centerpiece.
-- Lv 100: Royal Purple Joestar Star Birthmark frame with shimmering sparks.

local LevelFrame = {}

export type TierSpec = {
	tier: number,
	minLevel: number,
	name: string,
	main: Color3,
	hi: Color3,
	dark: Color3,
	gem: Color3,
	crest: "None" | "Chevron" | "Arrow" | "ArrowMk2" | "Requiem" | "JoestarStar",
}

local INK = Color3.fromRGB(18, 12, 28)

local TIERS: { TierSpec } = {
	{ tier = 0, minLevel = 1, name = "Unranked", main = Color3.fromRGB(46, 36, 70), hi = Color3.fromRGB(46, 36, 70), dark = Color3.fromRGB(28, 20, 46), gem = Color3.fromRGB(46, 36, 70), crest = "None" },
	{ tier = 1, minLevel = 10, name = "Bronze", main = Color3.fromRGB(168, 114, 72), hi = Color3.fromRGB(218, 166, 118), dark = Color3.fromRGB(104, 62, 36), gem = Color3.fromRGB(242, 200, 148), crest = "None" },
	{ tier = 2, minLevel = 20, name = "Silver", main = Color3.fromRGB(156, 166, 184), hi = Color3.fromRGB(218, 226, 240), dark = Color3.fromRGB(86, 94, 112), gem = Color3.fromRGB(190, 224, 255), crest = "None" },
	{ tier = 3, minLevel = 30, name = "Cobalt", main = Color3.fromRGB(94, 178, 226), hi = Color3.fromRGB(174, 232, 255), dark = Color3.fromRGB(42, 92, 146), gem = Color3.fromRGB(224, 252, 255), crest = "Chevron" },
	{ tier = 4, minLevel = 40, name = "Amethyst", main = Color3.fromRGB(158, 96, 232), hi = Color3.fromRGB(220, 164, 255), dark = Color3.fromRGB(82, 36, 144), gem = Color3.fromRGB(255, 196, 255), crest = "Chevron" },
	{ tier = 5, minLevel = 50, name = "Crimson", main = Color3.fromRGB(226, 74, 108), hi = Color3.fromRGB(255, 148, 164), dark = Color3.fromRGB(132, 26, 52), gem = Color3.fromRGB(255, 214, 118), crest = "Chevron" },
	{ tier = 6, minLevel = 60, name = "Sovereign Gold", main = Color3.fromRGB(232, 174, 58), hi = Color3.fromRGB(255, 232, 134), dark = Color3.fromRGB(146, 92, 22), gem = Color3.fromRGB(255, 116, 86), crest = "Chevron" },
	{ tier = 7, minLevel = 70, name = "Stand Arrow", main = Color3.fromRGB(206, 152, 68), hi = Color3.fromRGB(252, 214, 128), dark = Color3.fromRGB(118, 76, 26), gem = Color3.fromRGB(255, 112, 64), crest = "Arrow" },
	{ tier = 8, minLevel = 80, name = "Gilded Stand Arrow", main = Color3.fromRGB(242, 186, 54), hi = Color3.fromRGB(255, 244, 168), dark = Color3.fromRGB(144, 88, 18), gem = Color3.fromRGB(128, 238, 255), crest = "ArrowMk2" },
	{ tier = 9, minLevel = 90, name = "Requiem Beetle", main = Color3.fromRGB(224, 62, 72), hi = Color3.fromRGB(255, 218, 106), dark = Color3.fromRGB(122, 22, 38), gem = Color3.fromRGB(255, 240, 142), crest = "Requiem" },
	{ tier = 10, minLevel = 100, name = "Joestar Star", main = Color3.fromRGB(176, 76, 240), hi = Color3.fromRGB(242, 168, 255), dark = Color3.fromRGB(96, 28, 168), gem = Color3.fromRGB(255, 214, 92), crest = "JoestarStar" },
}

function LevelFrame.specFor(level: number): TierSpec
	local chosen = TIERS[1]
	for _, spec in TIERS do
		if level >= spec.minLevel then
			chosen = spec
		end
	end
	return chosen
end

local function px(parent: Instance, name: string, x: number, y: number, w: number, h: number, color: Color3, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(w, h)
	f.ZIndex = z
	f.Parent = parent
	return f
end

-- Removes any existing LevelFrame overlay and border strokes from `target`.
function LevelFrame.clear(target: GuiObject)
	local old = target:FindFirstChild("PbaLevelFrame")
	if old then
		old:Destroy()
	end
	for _, child in target:GetChildren() do
		if child:IsA("UIStroke") then
			child:Destroy()
		end
	end
end

-- Attaches or refreshes an ornate pixel-art level border overlay on `target`.
-- Keeps Lv 1-9 borderless (subtle 1px dark rim only).
function LevelFrame.apply(target: GuiObject, level: number, zBase: number?): Frame
	LevelFrame.clear(target)
	local spec = LevelFrame.specFor(level)
	local z = zBase or (target.ZIndex + 4)

	local overlay = Instance.new("Frame")
	overlay.Name = "PbaLevelFrame"
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.ZIndex = z
	overlay.Parent = target

	-- Lv 1-9: clean borderless dark slot (per design: no ornate border at Lv 1).
	if spec.tier == 0 then
		local rim = Instance.new("UIStroke")
		rim.Name = "LevelFrameStroke"
		rim.Color = spec.main
		rim.Thickness = 1
		rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		rim.Parent = target
		return overlay
	end

	local stroke = Instance.new("UIStroke")
	stroke.Name = "LevelFrameStroke"
	stroke.Color = spec.main
	stroke.Thickness = if spec.tier >= 5 then 3 elseif spec.tier >= 2 then 2 else 1.5
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = target

	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, spec.hi),
		ColorSequenceKeypoint.new(0.5, spec.main),
		ColorSequenceKeypoint.new(1, spec.dark),
	})
	grad.Rotation = 45
	grad.Parent = stroke

	-- Corner pixel shields (BDragon stepped corners + Fortnite corner caps).
	local cSize = if spec.tier >= 7 then 7 elseif spec.tier >= 4 then 6 else 4
	local corners = {
		{ x = 0, y = 0, ax = 0, ay = 0, ox = -2, oy = -2 },
		{ x = 1, y = 0, ax = 1, ay = 0, ox = 2, oy = -2 },
		{ x = 0, y = 1, ax = 0, ay = 1, ox = -2, oy = 2 },
		{ x = 1, y = 1, ax = 1, ay = 1, ox = 2, oy = 2 },
	}
	for i, c in corners do
		local cap = Instance.new("Frame")
		cap.Name = `Corner{i}`
		cap.AnchorPoint = Vector2.new(c.ax, c.ay)
		cap.Position = UDim2.new(c.x, c.ox, c.y, c.oy)
		cap.Size = UDim2.fromOffset(cSize, cSize)
		cap.BackgroundColor3 = spec.hi
		cap.BorderSizePixel = 1
		cap.BorderColor3 = INK
		cap.ZIndex = z + 1
		cap.Parent = overlay
		if spec.tier >= 4 then
			local inner = Instance.new("Frame")
			inner.AnchorPoint = Vector2.new(0.5, 0.5)
			inner.Position = UDim2.fromScale(0.5, 0.5)
			inner.Size = UDim2.fromOffset(math.max(2, cSize - 3), math.max(2, cSize - 3))
			inner.BackgroundColor3 = spec.gem
			inner.BorderSizePixel = 0
			inner.ZIndex = z + 2
			inner.Parent = cap
		end
	end

	-- Side chevrons for Tier 3+
	if spec.tier >= 3 then
		for _, sx in { 0, 1 } do
			local chev = Instance.new("Frame")
			chev.AnchorPoint = Vector2.new(0.5, 0.5)
			chev.Position = UDim2.new(sx, if sx == 0 then -1 else 1, 0.5, 0)
			chev.Size = UDim2.fromOffset(3, if spec.tier >= 7 then 10 else 6)
			chev.BackgroundColor3 = spec.hi
			chev.BorderSizePixel = 1
			chev.BorderColor3 = INK
			chev.ZIndex = z + 1
			chev.Parent = overlay
		end
	end

	-- Top centerpiece crests for Lv 70 / Lv 80 / Lv 90 / Lv 100!
	if spec.crest == "Arrow" or spec.crest == "ArrowMk2" then
		local crest = Instance.new("Frame")
		crest.Name = "StandArrowCrest"
		crest.AnchorPoint = Vector2.new(0.5, 0.5)
		crest.Position = UDim2.new(0.5, 0, 0, -2)
		crest.Size = UDim2.fromOffset(if spec.crest == "ArrowMk2" then 24 else 14, 10)
		crest.BackgroundTransparency = 1
		crest.ZIndex = z + 3
		crest.Parent = overlay

		-- Barbed golden Stand Arrowhead pointing up
		px(crest, "Tip", if spec.crest == "ArrowMk2" then 10 else 5, 0, 4, 2, spec.hi, z + 4)
		px(crest, "Mid", if spec.crest == "ArrowMk2" then 8 else 3, 2, 8, 3, spec.main, z + 4)
		px(crest, "Base", if spec.crest == "ArrowMk2" then 6 else 1, 5, 12, 3, spec.dark, z + 4)
		px(crest, "Core", if spec.crest == "ArrowMk2" then 10 else 5, 3, 4, 3, spec.gem, z + 5)
		if spec.crest == "ArrowMk2" then
			-- Swept gilded wings on Lv 80 Stand Arrow Mk.II
			px(crest, "WingL", 0, 4, 7, 3, spec.hi, z + 3)
			px(crest, "WingR", 17, 4, 7, 3, spec.hi, z + 3)
		end
	elseif spec.crest == "Requiem" then
		local crest = Instance.new("Frame")
		crest.Name = "RequiemBeetleCrest"
		crest.AnchorPoint = Vector2.new(0.5, 0.5)
		crest.Position = UDim2.new(0.5, 0, 0, -2)
		crest.Size = UDim2.fromOffset(26, 11)
		crest.BackgroundTransparency = 1
		crest.ZIndex = z + 3
		crest.Parent = overlay

		-- Rhinoceros Beetle forked Y-horn + armored shell + gilded Requiem wings
		px(crest, "HornL", 10, 0, 2, 3, spec.hi, z + 5)
		px(crest, "HornR", 14, 0, 2, 3, spec.hi, z + 5)
		px(crest, "Shell", 9, 3, 8, 7, spec.main, z + 4)
		px(crest, "Seam", 12, 4, 2, 5, spec.gem, z + 5)
		px(crest, "WingL", 0, 4, 9, 4, spec.hi, z + 3)
		px(crest, "WingR", 17, 4, 9, 4, spec.hi, z + 3)
	elseif spec.crest == "JoestarStar" then
		-- Lv 100: Purplish Joestar Birthmark Star emblem at top + bottom starlet
		local starTop = Instance.new("TextLabel")
		starTop.Name = "JoestarStarTop"
		starTop.AnchorPoint = Vector2.new(0.5, 0.5)
		starTop.Position = UDim2.new(0.5, 0, 0, -1)
		starTop.Size = UDim2.fromOffset(18, 16)
		starTop.BackgroundTransparency = 1
		starTop.Font = Enum.Font.Arcade
		starTop.Text = "★"
		starTop.TextSize = 15
		starTop.TextColor3 = spec.gem
		starTop.TextStrokeColor3 = INK
		starTop.TextStrokeTransparency = 0
		starTop.ZIndex = z + 4
		starTop.Parent = overlay

		local starBot = Instance.new("TextLabel")
		starBot.Name = "JoestarStarBot"
		starBot.AnchorPoint = Vector2.new(0.5, 0.5)
		starBot.Position = UDim2.new(0.5, 0, 1, 1)
		starBot.Size = UDim2.fromOffset(12, 12)
		starBot.BackgroundTransparency = 1
		starBot.Font = Enum.Font.Arcade
		starBot.Text = "★"
		starBot.TextSize = 10
		starBot.TextColor3 = spec.hi
		starBot.TextStrokeColor3 = INK
		starBot.TextStrokeTransparency = 0
		starBot.ZIndex = z + 4
		starBot.Parent = overlay
	end

	return overlay
end

return LevelFrame
