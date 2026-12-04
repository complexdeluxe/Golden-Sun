--!strict
-- The Part carousel: pick which story Part to play.
--
-- The picked Part's art fills the window behind everything, dimmed. Its
-- thumbnail sits front and centre with its neighbours smaller on each side,
-- and the arrows move along Parts 1 to 5 (no wrap). A locked Part shows a
-- padlock and what opens it. Pressing an open Part grows its thumbnail to
-- the window's size and calls onPick; the campaign map then opens with that
-- picture over it, fading away (see ActMapScreen and takeReveal).

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local WindowKit = require(script.Parent.WindowKit)
local PartArt = require(script.Parent.PartArt)

type PartView = HubTypes.PartView

local Colors = WindowKit.Colors

export type Options = {
	parts: { PartView },
	-- The Part to start on. Defaults to the player's focus Part.
	start: number?,
	onPick: (part: number) -> (),
	onClose: () -> (),
	toast: (message: string) -> (),
}

export type Picker = { setParts: (parts: { PartView }) -> (), destroy: () -> () }

local CENTER_W, CENTER_H = 256, 144
local SIDE_W, SIDE_H = 128, 72

local PartSelect = {}

-- The picked Part, set when a pick grows its picture, so the map that opens
-- next starts under that picture and fades it away.
local revealPart: number? = nil
function PartSelect.takeReveal(): number?
	local part = revealPart
	revealPart = nil
	return part
end

-- The Part's picture over the window area of `layer`, fading away to show
-- the map under it. Used when the map opens.
function PartSelect.reveal(layer: Frame, part: number)
	local cover = PixelUi.image(layer, "Reveal", WindowKit.WINDOW_X, WindowKit.WINDOW_Y + WindowKit.BODY_Y,
		WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y, PartArt.thumbnail(part) or "")
	cover.ScaleType = Enum.ScaleType.Crop
	cover.BackgroundColor3 = PartArt.style(part).color
	cover.BackgroundTransparency = 0
	cover.ZIndex = 50
	local info = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tween = TweenService:Create(cover, info, { ImageTransparency = 1, BackgroundTransparency = 1 })
	tween.Completed:Once(function()
		cover:Destroy()
	end)
	tween:Play()
end

type Card = { frame: Frame, image: ImageLabel, lock: TextLabel, title: TextLabel, press: TextButton, fallback: TextLabel }

local function card(parent: Instance, name: string, w: number, h: number): Card
	local frame = PixelUi.frame(parent, name, 0, 0, w, h, Colors.Ink)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Colors.Ink
	stroke.Thickness = 3
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	local image = PixelUi.image(frame, "Art", 0, 0, w, h, "")
	image.ScaleType = Enum.ScaleType.Crop
	local fallback = MenuKit.label(frame, "Fallback", 0, 0, w, h, "", MenuKit.TITLE, Colors.Text, Enum.TextXAlignment.Center)
	local lock = MenuKit.label(frame, "Lock", 0, 0, w, h, "", MenuKit.TITLE, Colors.Text, Enum.TextXAlignment.Center)
	lock.TextWrapped = true
	lock.ZIndex = 3
	local title = MenuKit.label(frame, "Title", 0, h - 18, w, 16, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
	title.ZIndex = 3
	local press = PixelUi.button(frame, "Press", 0, 0, w, h, "")
	press.ZIndex = 4
	-- Everything follows the frame's size, so the art grows with it when a
	-- Part is picked.
	for _, item in { image, fallback, lock, press } do
		(item :: GuiObject).Size = UDim2.fromScale(1, 1)
	end
	title.Position = UDim2.new(0, 0, 1, -18)
	title.Size = UDim2.new(1, 0, 0, 16)
	return { frame = frame, image = image, lock = lock, title = title, press = press, fallback = fallback }
end

function PartSelect.open(layer: Frame, options: Options): Picker
	local parts = options.parts
	local window = WindowKit.window(layer, "PartSelect", "CHOOSE A PART", options.onClose)
	local body = window.body
	body.ClipsDescendants = true

	-- Crossfading dual backdrops so switching Parts fades smoothly instead of jump-cutting.
	local backdropA = PixelUi.image(body, "BackdropA", 0, 0, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y, "")
	backdropA.ScaleType = Enum.ScaleType.Crop
	backdropA.ImageColor3 = Color3.fromRGB(120, 112, 136)
	backdropA.ImageTransparency = 0.35
	local backdropB = PixelUi.image(body, "BackdropB", 0, 0, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y, "")
	backdropB.ScaleType = Enum.ScaleType.Crop
	backdropB.ImageColor3 = Color3.fromRGB(120, 112, 136)
	backdropB.ImageTransparency = 1
	local dim = PixelUi.frame(body, "Dim", 0, 0, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y, Colors.Veil)
	dim.BackgroundTransparency = 0.35

	local centerX, centerY = WindowKit.WINDOW_W // 2, 118
	-- Animated 5-fps pixel fire aura behind the center card for PERFECT CLEAR Parts (11/11).
	local fireAura = PixelUi.frame(body, "PerfectFireAura", centerX, centerY, CENTER_W + 24, CENTER_H + 24)
	fireAura.AnchorPoint = Vector2.new(0.5, 0.5)
	fireAura.ZIndex = 1
	fireAura.Visible = false
	local flames: { Frame } = {}
	local flameColors = { Color3.fromRGB(255, 110, 40), Color3.fromRGB(255, 196, 56), Color3.fromRGB(196, 96, 255) }
	for i = 1, 24 do
		local side = (i - 1) % 4
		local t = ((i - 1) // 4 + 0.5) / 6
		local fx, fy = 0, 0
		if side == 0 then fx = math.round(t * (CENTER_W + 16)); fy = 2
		elseif side == 1 then fx = math.round(t * (CENTER_W + 16)); fy = CENTER_H + 14
		elseif side == 2 then fx = 2; fy = math.round(t * (CENTER_H + 14))
		else fx = CENTER_W + 14; fy = math.round(t * (CENTER_H + 14))
		end
		local flame = PixelUi.frame(fireAura, `Flame{i}`, fx, fy, 10, 10, flameColors[(i % 3) + 1])
		flame.BackgroundTransparency = 0.2
		table.insert(flames, flame)
	end
	local fireAlive = true
	task.spawn(function()
		local tickIdx = 0
		while fireAlive and fireAura.Parent do
			if fireAura.Visible then
				tickIdx += 1
				for i, flame in flames do
					local phase = (tickIdx + i) % 3
					flame.BackgroundColor3 = flameColors[phase + 1]
					local sz = if phase == 0 then 12 elseif phase == 1 then 9 else 7
					flame.Size = UDim2.fromOffset(sz, sz)
					flame.BackgroundTransparency = if phase == 2 then 0.45 else 0.15
				end
			end
			task.wait(0.2) -- 5 fps retro pixel fire flicker
		end
	end)

	local left = card(body, "Left", SIDE_W, SIDE_H)
	left.frame.Position = UDim2.fromOffset(centerX - 206, centerY)
	local right = card(body, "Right", SIDE_W, SIDE_H)
	right.frame.Position = UDim2.fromOffset(centerX + 206, centerY)
	local center = card(body, "Center", CENTER_W, CENTER_H)
	center.frame.Position = UDim2.fromOffset(centerX, centerY)
	center.frame.ZIndex = 2
	local centerStroke = center.frame:FindFirstChildOfClass("UIStroke") :: UIStroke

	local function arrow(name: string, x: number, text: string): TextButton
		local button = PixelUi.button(body, name, x, centerY - 24, 30, 48, text)
		button.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
		button.TextSize = 40
		button.TextColor3 = Colors.Text
		local stroke = Instance.new("UIStroke")
		stroke.Color = Colors.Ink
		stroke.Thickness = 2
		stroke.Parent = button
		button.ZIndex = 5
		return button
	end
	local prev = arrow("Prev", centerX - CENTER_W // 2 - 40, "◀")
	local nextButton = arrow("Next", centerX + CENTER_W // 2 + 10, "▶")

	local heading = WindowKit.label(body, "Heading", 0, 200, WindowKit.WINDOW_W, 18, "", MenuKit.TITLE, Colors.GoldHi, Enum.TextXAlignment.Center)
	local status = WindowKit.label(body, "Status", 0, 220, WindowKit.WINDOW_W, 14, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
	local go = WindowKit.button(body, "Go", WindowKit.WINDOW_W // 2 - 80, 242, 160, 26, "SET OUT", "Primary", MenuKit.TEXT)

	local function byPart(part: number): PartView?
		for _, view in parts do
			if view.part == part then return view end
		end
		return nil
	end
	local index = math.clamp(options.start or 1, 1, 5)
	local leaving = false

	local function paint(target: Card, part: number?, big: boolean)
		target.frame.Visible = part ~= nil
		if not part then return end
		local view = byPart(part)
		local style = PartArt.style(part)
		local art = PartArt.thumbnail(part)
		target.image.Image = art or ""
		target.image.Visible = art ~= nil
		target.frame.BackgroundColor3 = style.color
		target.fallback.Text = if art then "" else style.short
		local locked = view == nil or view.state == "Locked"
		target.image.ImageColor3 = if locked then Color3.fromRGB(90, 86, 104) else Color3.new(1, 1, 1)
		target.lock.Text = if locked then (if big then `LOCKED\n{string.upper(if view and view.requirement then view.requirement else "Coming soon")}` else "LOCKED") else ""
		target.lock.TextSize = if big then MenuKit.TEXT else MenuKit.SMALL
		target.title.Text = if big then "" else style.short
	end

	local lastBackdropArt = ""
	local function render(slideDir: number?)
		paint(center, index, true)
		paint(left, if index > 1 then index - 1 else nil, false)
		paint(right, if index < 5 then index + 1 else nil, false)
		prev.Visible = index > 1
		nextButton.Visible = index < 5

		-- Smooth sliding + scaling carousel transition when stepping left/right.
		if slideDir and slideDir ~= 0 then
			local info = TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			center.frame.Position = UDim2.fromOffset(centerX + slideDir * 130, centerY)
			center.frame.Size = UDim2.fromOffset(SIDE_W + 40, SIDE_H + 22)
			TweenService:Create(center.frame, info, {
				Position = UDim2.fromOffset(centerX, centerY),
				Size = UDim2.fromOffset(CENTER_W, CENTER_H),
			}):Play()
			if left.frame.Visible then
				left.frame.Position = UDim2.fromOffset(centerX - 206 + slideDir * 80, centerY)
				TweenService:Create(left.frame, info, { Position = UDim2.fromOffset(centerX - 206, centerY) }):Play()
			end
			if right.frame.Visible then
				right.frame.Position = UDim2.fromOffset(centerX + 206 + slideDir * 80, centerY)
				TweenService:Create(right.frame, info, { Position = UDim2.fromOffset(centerX + 206, centerY) }):Play()
			end
		end

		local style = PartArt.style(index)
		local view = byPart(index)
		local nextArt = PartArt.thumbnail(index) or ""
		if nextArt ~= lastBackdropArt then
			backdropB.Image = lastBackdropArt
			backdropB.ImageTransparency = if lastBackdropArt ~= "" then 0.35 else 1
			backdropA.Image = nextArt
			backdropA.ImageTransparency = 1
			lastBackdropArt = nextArt
			local fadeInfo = TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			TweenService:Create(backdropA, fadeInfo, { ImageTransparency = 0.35 }):Play()
			TweenService:Create(backdropB, fadeInfo, { ImageTransparency = 1 }):Play()
		end
		heading.Text = `PART {index}  ·  {string.upper(style.title)}`
		local perfectClear = view ~= nil and view.castleCleared and view.clearedNodes >= view.totalNodes
		fireAura.Visible = perfectClear
		centerStroke.Color = if perfectClear then Color3.fromRGB(196, 96, 255) elseif view and view.state ~= "Locked" then Colors.Gold else Colors.Ink
		if not view or view.state == "Locked" then
			status.Text = if view and view.requirement then string.upper(view.requirement) else "COMING SOON"
			status.TextColor3 = Colors.Muted
			go.setStyle("Muted")
		elseif perfectClear then
			status.Text = `PERFECT CLEAR  ·  {view.clearedNodes} / {view.totalNodes}`
			status.TextColor3 = Color3.fromRGB(204, 118, 255)
			go.setStyle("Primary")
		else
			-- Show out of 10 until the secret Castle is unlocked/cleared so it isn't spoiled.
			local shownTotal = if view.clearedNodes >= 10 then view.totalNodes else math.max(10, view.totalNodes - 1)
			status.Text = `{view.clearedNodes} / {shownTotal} CLEARED`
			status.TextColor3 = Colors.Text
			go.setStyle("Primary")
		end
	end

	local function step(delta: number)
		if leaving then return end
		local nextIdx = math.clamp(index + delta, 1, 5)
		if nextIdx == index then return end
		index = nextIdx
		render(delta)
	end

	local function pick()
		if leaving then return end
		local view = byPart(index)
		if not view or view.state == "Locked" then
			options.toast(if view and view.requirement then view.requirement .. " first." else "That Part isn't open yet.")
			return
		end
		leaving = true
		local part = index
		left.frame.Visible = false
		right.frame.Visible = false
		prev.Visible = false
		nextButton.Visible = false
		heading.Visible = false
		status.Visible = false
		go.frame.Visible = false
		center.lock.Text = ""
		-- Grow the thumbnail to fill the window; the map fades in under it.
		local grow = TweenService:Create(center.frame, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = UDim2.fromOffset(WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y),
			Position = UDim2.fromOffset(WindowKit.WINDOW_W // 2, (WindowKit.WINDOW_H - WindowKit.BODY_Y) // 2),
		})
		grow:Play()
		grow.Completed:Wait()
		revealPart = part
		options.onPick(part)
	end

	prev.Activated:Connect(function() step(-1) end)
	nextButton.Activated:Connect(function() step(1) end)
	left.press.Activated:Connect(function() step(-1) end)
	right.press.Activated:Connect(function() step(1) end)
	center.press.Activated:Connect(pick)
	go.button.Activated:Connect(pick)
	render()

	return {
		setParts = function(next: { PartView })
			parts = next
			if not leaving then render() end
		end,
		destroy = function()
			fireAlive = false
			window.destroy()
		end,
	}
end

return PartSelect
