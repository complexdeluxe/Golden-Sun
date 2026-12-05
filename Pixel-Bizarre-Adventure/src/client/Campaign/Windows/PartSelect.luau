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

	-- The selected Part's art behind everything, dimmed and greyed.
	local backdrop = PixelUi.image(body, "Backdrop", 0, 0, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y, "")
	backdrop.ScaleType = Enum.ScaleType.Crop
	backdrop.ImageColor3 = Color3.fromRGB(120, 112, 136)
	backdrop.ImageTransparency = 0.35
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
	local lobbyMode: "Solo" | "Multi" = "Solo"
	local function setMode(m: "Solo" | "Multi")
		lobbyMode = m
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
	soloBtn.button.Activated:Connect(function() setMode("Solo") end)
	multiBtn.button.Activated:Connect(function() setMode("Multi") end)
	local go = WindowKit.button(body, "Go", WindowKit.WINDOW_W // 2 - 80, 242, 160, 26, "SET OUT", "Primary", MenuKit.TEXT)

	-- Pure Red/Orange/Yellow Organic Rising Pixel Fire Border for Castle-Cleared Parts (zero purple!)
	local fireContainer = WindowKit.frame(center.frame, "PerfectFireBorder", -6, -6, CENTER_W + 12, CENTER_H + 12)
	fireContainer.ZIndex = 2
	fireContainer.Visible = false
	type Tongue = { frame: Frame, baseY: number, baseH: number, phase: number, speed: number }
	local tongues: { Tongue } = {}
	local FIRE_PAL = { Color3.fromHex("#ff2a00"), Color3.fromHex("#ff6b00"), Color3.fromHex("#ffb800"), Color3.fromHex("#fff0a8") }
	for fIdx = 1, 24 do
		local fx = math.round((fIdx - 1) * ((CENTER_W + 12) / 24))
		local f = PixelUi.frame(fireContainer, `T{fIdx}`, fx, -2, 8, 8, FIRE_PAL[(fIdx % #FIRE_PAL) + 1])
		table.insert(tongues, { frame = f, baseY = -2, baseH = 8, phase = fIdx * 0.7, speed = 4 + (fIdx % 3) })
	end
	local fireTime = 0
	local fireConn = RunService.RenderStepped:Connect(function(dt)
		if not fireContainer.Visible then return end
		fireTime += dt
		for _, t in tongues do
			local h = math.max(3, math.round(t.baseH + math.sin(fireTime * t.speed + t.phase) * 4))
			t.frame.Size = UDim2.fromOffset(8, h)
			t.frame.Position = UDim2.fromOffset(t.frame.Position.X.Offset, t.baseY - (h - t.baseH))
		end
	end)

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

	local function render()
		paint(center, index, true)
		paint(left, if index > 1 then index - 1 else nil, false)
		paint(right, if index < 5 then index + 1 else nil, false)
		prev.Visible = index > 1
		nextButton.Visible = index < 5
		local style = PartArt.style(index)
		local view = byPart(index)
		backdrop.Image = PartArt.thumbnail(index) or ""
		fireContainer.Visible = view ~= nil and view.castleCleared == true
		heading.Text = `PART {index}  ·  {string.upper(style.title)}`
		centerStroke.Color = if view and view.state ~= "Locked" then Colors.Gold else Colors.Ink
		if not view or view.state == "Locked" then
			status.Text = if view and view.requirement then string.upper(view.requirement) else "COMING SOON"
			status.TextColor3 = Colors.Muted
			go.setStyle("Muted")
		else
			status.Text = if view.state == "Cleared" then `CLEARED  ·  {view.clearedNodes} / {view.totalNodes}`
				else `{view.clearedNodes} / {view.totalNodes} CLEARED`
			status.TextColor3 = if view.state == "Cleared" then Colors.Emerald else Colors.Text
			go.setStyle("Primary")
		end
	end

	local function step(delta: number)
		if leaving then return end
		index = math.clamp(index + delta, 1, 5)
		render()
	end

	local function pick()
		if leaving then return end
		local view = byPart(index)
		if not view or view.state == "Locked" then
			options.toast(if view and view.requirement then view.requirement .. " first." else "That Part isn't open yet.")
			return
		end
		multiModal.Visible = false
		fireContainer.Visible = false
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
	hostBtn.button.Activated:Connect(pick)
	render()

	return {
		setParts = function(next: { PartView })
			parts = next
			if not leaving then render() end
		end,
		destroy = function()
			fireConn:Disconnect()
			window.destroy(leaving)
		end,
	}
end

return PartSelect
