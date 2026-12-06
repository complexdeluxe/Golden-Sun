--!strict
-- The Part carousel: pick which story Part to play.
--
-- The picked Part's art fills the window behind everything, dimmed. Its
-- thumbnail sits front and centre with its neighbours smaller on each side,
-- and the arrows move along Parts 1 to 5 (no wrap). A locked Part shows a
-- padlock and what opens it. Pressing an open Part grows its thumbnail to
-- the window's size and calls onPick; the campaign map then opens with that
-- picture over it, fading away (see ActMapScreen and takeReveal).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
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
	local left = card(body, "Left", SIDE_W, SIDE_H)
	left.frame.Position = UDim2.fromOffset(centerX - 206, centerY)
	local right = card(body, "Right", SIDE_W, SIDE_H)
	right.frame.Position = UDim2.fromOffset(centerX + 206, centerY)
	local center = card(body, "Center", CENTER_W, CENTER_H)
	center.frame.Position = UDim2.fromOffset(centerX, centerY)
	center.frame.ZIndex = 2
	local centerStroke = center.frame:FindFirstChildOfClass("UIStroke") :: UIStroke

	-- Organic multi-layer Red/Orange/Yellow/White-Hot rising pixel fire border (ZERO purple!).
	-- Parented directly to center.frame with Scale coordinates so it tracks seamlessly during slide/expand!
	local fireAura = Instance.new("Frame")
	fireAura.Name = "PerfectFireBorder"
	fireAura.BackgroundTransparency = 1
	fireAura.BorderSizePixel = 0
	fireAura.Size = UDim2.fromScale(1, 1)
	fireAura.ZIndex = 0
	fireAura.Visible = false
	fireAura.Parent = center.frame
	local baseGlow = Instance.new("UIStroke")
	baseGlow.Color = Color3.fromRGB(255, 112, 18)
	baseGlow.Thickness = 4
	baseGlow.Transparency = 0.25
	baseGlow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	baseGlow.Parent = fireAura
	type FlameTongue = {
		frame: Frame,
		core: Frame?,
		edge: "Top" | "Left" | "Right",
		frac: number,
		baseW: number,
		minH: number,
		maxH: number,
		freq: number,
		phase: number,
		lean: number,
	}
	local flames: { FlameTongue } = {}
	local FIRE_OUTER = {
		Color3.fromRGB(184, 24, 8),
		Color3.fromRGB(236, 58, 12),
		Color3.fromRGB(255, 124, 16),
	}
	local FIRE_CORE = {
		Color3.fromRGB(255, 212, 48),
		Color3.fromRGB(255, 246, 178),
	}
	for i = 0, 27 do
		local frac = i / 27
		local w = math.random(7, 13)
		local minH = math.random(6, 11)
		local maxH = math.random(16, 28)
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 1)
		f.Position = UDim2.new(frac, 0, 0, 2)
		f.Size = UDim2.fromOffset(w, minH)
		f.BackgroundColor3 = FIRE_OUTER[(i % #FIRE_OUTER) + 1]
		f.ZIndex = 0
		f.Parent = fireAura
		local core = Instance.new("Frame")
		core.BorderSizePixel = 0
		core.AnchorPoint = Vector2.new(0.5, 1)
		core.Position = UDim2.new(0.5, 0, 1, 0)
		core.Size = UDim2.fromOffset(math.max(3, w - 4), math.max(4, minH // 2))
		core.BackgroundColor3 = FIRE_CORE[(i % #FIRE_CORE) + 1]
		core.ZIndex = 1
		core.Parent = f
		table.insert(flames, {
			frame = f,
			core = core,
			edge = "Top",
			frac = frac,
			baseW = w,
			minH = minH,
			maxH = maxH,
			freq = 4.2 + math.random() * 5.6,
			phase = math.random() * math.pi * 2,
			lean = (math.random() - 0.5) * 3,
		})
	end
	for i = 0, 11 do
		local frac = i / 11
		for _, side in { "Left", "Right" } do
			local w = math.random(5, 9)
			local minH = math.random(7, 12)
			local maxH = math.random(14, 22)
			local f = Instance.new("Frame")
			f.BorderSizePixel = 0
			f.AnchorPoint = Vector2.new(0.5, 1)
			f.Position = UDim2.new(if side == "Left" then 0 else 1, if side == "Left" then -2 else 2, frac, 4)
			f.Size = UDim2.fromOffset(w, minH)
			f.BackgroundColor3 = FIRE_OUTER[(i % #FIRE_OUTER) + 1]
			f.ZIndex = 0
			f.Parent = fireAura
			local core = Instance.new("Frame")
			core.BorderSizePixel = 0
			core.AnchorPoint = Vector2.new(0.5, 1)
			core.Position = UDim2.new(0.5, 0, 1, 0)
			core.Size = UDim2.fromOffset(math.max(2, w - 3), math.max(4, minH // 2))
			core.BackgroundColor3 = FIRE_CORE[1]
			core.ZIndex = 1
			core.Parent = f
			table.insert(flames, {
				frame = f,
				core = core,
				edge = side :: any,
				frac = frac,
				baseW = w,
				minH = minH,
				maxH = maxH,
				freq = 4.5 + math.random() * 5.0,
				phase = math.random() * math.pi * 2,
				lean = if side == "Left" then -1.5 else 1.5,
			})
		end
	end
	local emberTimer = 0
	local function spawnEmber()
		local onTop = math.random() < 0.7
		local ex = if onTop then math.random() else (if math.random() < 0.5 then 0 else 1)
		local ey = if onTop then 0 else math.random()
		local sz = if math.random() < 0.45 then 3 else 2
		local ember = Instance.new("Frame")
		ember.BorderSizePixel = 0
		ember.BackgroundColor3 = if math.random() < 0.5 then Color3.fromRGB(255, 224, 68) else Color3.fromRGB(255, 118, 22)
		ember.Position = UDim2.new(ex, math.random(-3, 3), ey, math.random(-6, 0))
		ember.Size = UDim2.fromOffset(sz, sz)
		ember.ZIndex = 1
		ember.Parent = fireAura
		local tw = TweenService:Create(ember, TweenInfo.new(0.55 + math.random() * 0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.new(ex, math.random(-10, 10), ey, -math.random(18, 36)),
			BackgroundTransparency = 1,
		})
		tw.Completed:Once(function()
			if ember.Parent then ember:Destroy() end
		end)
		tw:Play()
	end
	local fireAlive = true
	local fireT = 0
	local fireConn: RBXScriptConnection? = nil
	fireConn = RunService.RenderStepped:Connect(function(dt: number)
		if not fireAlive or not fireAura.Parent then
			if fireConn then fireConn:Disconnect() end
			return
		end
		if not fireAura.Visible then return end
		fireT += dt
		for _, col in flames do
			local n1 = math.sin(fireT * col.freq + col.phase)
			local n2 = math.sin(fireT * (col.freq * 1.73) + col.phase * 2.1) * 0.45
			local intensity = math.clamp(0.5 + 0.36 * n1 + 0.24 * n2, 0, 1)
			local h = math.round(col.minH + (col.maxH - col.minH) * intensity)
			local w = math.max(4, math.round(col.baseW * (0.82 + 0.28 * intensity)))
			local sway = math.round(math.sin(fireT * 3.1 + col.phase) * 2 + col.lean)
			col.frame.Size = UDim2.fromOffset(w, h)
			col.frame.BackgroundColor3 = if intensity > 0.72 then FIRE_OUTER[3] elseif intensity > 0.38 then FIRE_OUTER[2] else FIRE_OUTER[1]
			col.frame.BackgroundTransparency = 0.04 + (1 - intensity) * 0.22
			if col.core then
				col.core.Size = UDim2.fromOffset(math.max(2, w - 4), math.max(3, math.round(h * 0.48)))
				col.core.BackgroundColor3 = if intensity > 0.78 then FIRE_CORE[2] else FIRE_CORE[1]
			end
			if col.edge == "Top" then
				col.frame.Position = UDim2.new(col.frac, sway, 0, 3)
			else
				col.frame.Position = UDim2.new(if col.edge == "Left" then 0 else 1, (if col.edge == "Left" then -2 else 2) + sway // 2, col.frac, 4)
			end
		end
		emberTimer += dt
		if emberTimer >= 0.08 then
			emberTimer = 0
			spawnEmber()
		end
	end)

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

	local heading = WindowKit.label(body, "Heading", 0, 198, WindowKit.WINDOW_W, 18, "", MenuKit.TITLE, Colors.GoldHi, Enum.TextXAlignment.Center)
	local status = WindowKit.label(body, "Status", 0, 217, WindowKit.WINDOW_W, 14, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
	local soloBtn = WindowKit.button(body, "SoloMode", 14, 6, 86, 20, "SOLO RUN", "Gold", MenuKit.TINY)
	local multiBtn = WindowKit.button(body, "MultiMode", 104, 6, 98, 20, "MULTIPLAYER", "Normal", MenuKit.TINY)
	local multiModal = WindowKit.inset(body, "MultiLobby", 120, 32, 304, 170, Colors.PanelDark, Colors.Gold)
	multiModal.ZIndex = 12
	multiModal.Visible = false
	WindowKit.label(multiModal, "MT", 8, 6, 288, 16, "MORIOH PARTY LOBBY  (CO-OP)", MenuKit.SMALL, Colors.GoldHi, Enum.TextXAlignment.Center).ZIndex = 13
	local multiPlayers = WindowKit.paragraph(multiModal, "MP", 12, 28, 280, 94, "", MenuKit.TINY, Colors.Text)
	multiPlayers.ZIndex = 13
	local hostBtn = WindowKit.button(multiModal, "Host", 52, 130, 200, 26, "EMBARK WITH LOBBY", "Primary", MenuKit.SMALL)
	hostBtn.frame.ZIndex = 14
	local function setRunLobby(m: "Solo" | "Multi")
		soloBtn.setStyle(if m == "Solo" then "Gold" else "Normal")
		multiBtn.setStyle(if m == "Multi" then "Gold" else "Normal")
		multiModal.Visible = m == "Multi"
		if m == "Multi" then
			local lines = { "ACTIVE MORIOH PLAYERS IN SERVER:" }
			for _, p in Players:GetPlayers() do
				table.insert(lines, `  * {string.upper(p.DisplayName)} (READY)`)
			end
			multiPlayers.Text = table.concat(lines, "\n")
		end
	end
	soloBtn.button.Activated:Connect(function() setRunLobby("Solo") end)
	multiBtn.button.Activated:Connect(function() setRunLobby("Multi") end)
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
		centerStroke.Color = if perfectClear then Color3.fromRGB(255, 146, 36) elseif view and view.state ~= "Locked" then Colors.Gold else Colors.Ink
		if not view or view.state == "Locked" then
			status.Text = if view and view.requirement then string.upper(view.requirement) else "COMING SOON"
			status.TextColor3 = Colors.Muted
			go.setStyle("Muted")
		elseif perfectClear then
			status.Text = `PERFECT CLEAR  ·  {view.clearedNodes} / {view.totalNodes}`
			status.TextColor3 = Color3.fromRGB(255, 206, 72)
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
		multiModal.Visible = false
		fireAura.Visible = false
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
	hostBtn.button.Activated:Connect(pick)
	render()

	return {
		setParts = function(next: { PartView })
			parts = next
			if not leaving then render() end
		end,
		destroy = function()
			fireAlive = false
			if fireConn then
				fireConn:Disconnect()
				fireConn = nil
			end
			-- Skip shrink-back tween when leaving via SET OUT so the reveal crossfade is seamless.
			window.destroy(leaving)
		end,
	}
end

return PartSelect
