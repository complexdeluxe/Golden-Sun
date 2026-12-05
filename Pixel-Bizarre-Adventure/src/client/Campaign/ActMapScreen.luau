--!strict
-- The campaign map for one story Part, in an 85% window over that Part's art.
--
-- Every stop shows from the start: Flags as little banners, Dungeons as
-- landmarks, all joined by a dotted trail. Locked stops are faded. The
-- Castle stays hidden until Dungeon 3 is cleared, then appears at the end
-- of the trail. Pick a stop, then START. PARTS opens the Part carousel and
-- HUB goes back to town.
--
-- The client places the stops (PartLayouts). The server decides links,
-- locks, play options and rewards.
--
-- Final attempt: when the lineage snapshot says this life is on its final
-- attempt, the map shows a warning, and START on an uncleared Castle asks for a
-- confirmation first. Confirming sends the Castle play option with the
-- server's `:confirm` suffix, which is what commits the player to the attempt.

local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local MapTypes = require(ReplicatedStorage.Shared.Contracts.MapTypes)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local CampaignUi = require(script.Parent.CampaignUi)
local Screen = require(script.Parent.Screen)
local WindowKit = require(script.Parent.Windows.WindowKit)
local CampaignDrops = require(ReplicatedStorage.Shared.Core.CampaignDrops)
local PartArt = require(script.Parent.Windows.PartArt)
local PartSelect = require(script.Parent.Windows.PartSelect)
local PathChoiceOverlay = require(script.Parent.Windows.PathChoiceOverlay)
local CharacterWindow = require(script.Parent.Windows.CharacterWindow)

type Snapshot = HubTypes.CampaignSnapshot
type NodeView = MapTypes.NodeView
type PlayOption = MapTypes.PlayOption

local Colors = WindowKit.Colors

-- The map well inside the window.
local MAP_X, MAP_Y, MAP_W, MAP_H = 6, 26, 532, 196
local FLAG = 28
local LANDMARK = 48

-- Where each stop sits on the map (its centre), per Part. Same trail order:
-- F1 F2 D1 F3 F4 D2 F5 F6 F7 D3 Castle.
local ORDER = { "F1", "F2", "D1", "F3", "F4", "D2", "F5", "F6", "F7", "D3", "Castle" }
local LAYOUTS: { [number]: { Vector2 } } = {
	[1] = {
		Vector2.new(40, 160), Vector2.new(92, 118), Vector2.new(150, 150), Vector2.new(198, 92), Vector2.new(250, 132),
		Vector2.new(304, 86), Vector2.new(352, 150), Vector2.new(402, 112), Vector2.new(446, 154), Vector2.new(488, 92), Vector2.new(442, 38),
	},
	[2] = {
		Vector2.new(40, 60), Vector2.new(96, 96), Vector2.new(150, 52), Vector2.new(204, 112), Vector2.new(250, 160),
		Vector2.new(306, 120), Vector2.new(352, 64), Vector2.new(400, 104), Vector2.new(444, 156), Vector2.new(492, 108), Vector2.new(470, 38),
	},
	[3] = {
		Vector2.new(42, 150), Vector2.new(90, 100), Vector2.new(146, 62), Vector2.new(204, 106), Vector2.new(250, 158),
		Vector2.new(306, 120), Vector2.new(356, 70), Vector2.new(406, 122), Vector2.new(450, 164), Vector2.new(494, 116), Vector2.new(470, 44),
	},
	[4] = {
		Vector2.new(46, 104), Vector2.new(96, 150), Vector2.new(152, 106), Vector2.new(200, 56), Vector2.new(254, 92),
		Vector2.new(306, 146), Vector2.new(356, 104), Vector2.new(400, 56), Vector2.new(448, 100), Vector2.new(494, 150), Vector2.new(486, 46),
	},
	[5] = {
		Vector2.new(40, 158), Vector2.new(84, 108), Vector2.new(140, 66), Vector2.new(196, 104), Vector2.new(244, 150),
		Vector2.new(300, 110), Vector2.new(346, 60), Vector2.new(398, 96), Vector2.new(442, 146), Vector2.new(492, 104), Vector2.new(452, 40),
	},
}

local KIND_TEXT: { [string]: string } = { F = "FLAG", D = "DUNGEON", C = "CASTLE" }
local function stopName(id: string): string
	if id == "Castle" then return "CASTLE" end
	return `{KIND_TEXT[string.sub(id, 1, 1)]} {string.sub(id, 2)}`
end

local ActMapScreen = {}

function ActMapScreen.new(root: Frame, actions: Screen.Actions): Screen.Screen
	local frame = PixelUi.frame(root, "ActMap", 0, 0, 320, 180, CampaignUi.Colors.Backdrop)
	local layer = WindowKit.frame(frame, "Layer", 0, 0, WindowKit.W, WindowKit.H)
	local layerScale = Instance.new("UIScale")
	layerScale.Scale = 0.5
	layerScale.Parent = layer

	-- The Part's art behind the window, dimmed.
	local backdrop = WindowKit.image(layer, "Backdrop", -200, -100, WindowKit.W + 400, WindowKit.H + 200, "")
	backdrop.ScaleType = Enum.ScaleType.Crop
	backdrop.ImageColor3 = Color3.fromRGB(120, 112, 136)
	local veil = WindowKit.frame(layer, "Veil", -200, -100, WindowKit.W + 400, WindowKit.H + 200, Colors.Veil)
	veil.BackgroundTransparency = 0.4

	local panel = MenuKit.panel(layer, "Window", WindowKit.WINDOW_X, WindowKit.WINDOW_Y, WindowKit.WINDOW_W, WindowKit.WINDOW_H, "")
	local win = panel.frame
	local title = assert(panel.title)
	title.TextSize = MenuKit.TEXT
	local levelLabel = WindowKit.label(win, "Level", WindowKit.WINDOW_W - 340, 2, 204, 18, "", MenuKit.SMALL, Colors.Emerald, Enum.TextXAlignment.Right)
	local partsButton = WindowKit.button(win, "Parts", WindowKit.WINDOW_W - 128, 3, 60, 16, "PARTS", "Normal", MenuKit.TINY)
	local hubButton = WindowKit.button(win, "Hub", WindowKit.WINDOW_W - 64, 3, 58, 16, "< HUB", "Normal", MenuKit.TINY)

	-- Map well.
	local map = WindowKit.inset(win, "Map", MAP_X, MAP_Y, MAP_W, MAP_H, Color3.fromRGB(196, 162, 112), Colors.Ink)
	map.ClipsDescendants = true
	local mapArt = WindowKit.image(map, "Art", 0, 0, MAP_W, MAP_H, "")
	local paper = WindowKit.frame(map, "Paper", 0, 0, MAP_W, MAP_H)
	local trail = WindowKit.frame(map, "Trail", 0, 0, MAP_W, MAP_H)
	local stops = WindowKit.frame(map, "Stops", 0, 0, MAP_W, MAP_H)
	local tip = WindowKit.label(map, "Tip", 0, 0, 160, 14, "", MenuKit.TINY, Colors.Text, Enum.TextXAlignment.Center)
	tip.BackgroundColor3 = Colors.Ink
	tip.BackgroundTransparency = 0.2
	tip.ZIndex = 8
	tip.Visible = false
	local finalBanner = WindowKit.label(map, "FinalAttempt", 6, 4, MAP_W - 12, 14,
		"FINAL ATTEMPT: A CASTLE DEFEAT ENDS THIS GENERATION", MenuKit.TINY, Colors.Crimson, Enum.TextXAlignment.Right)
	finalBanner.ZIndex = 8
	finalBanner.Visible = false

	-- Info panel under the map (shows Possible Drops + Shared Torment Selector, NO Easy/Normal/Extreme).
	local info = WindowKit.inset(win, "Info", 6, 226, WindowKit.WINDOW_W - 12, 74, Colors.Row, Colors.RowEdge)
	local stopTitle = WindowKit.label(info, "Title", 8, 4, 280, 16, "", MenuKit.TEXT, Colors.GoldHi)
	local stopPlace = WindowKit.label(info, "Place", 8, 22, 360, 12, "", MenuKit.TINY, Colors.Muted)
	local stopFoe = WindowKit.label(info, "Foe", 8, 36, 360, 12, "", MenuKit.TINY, Colors.Text)
	local stopReward = WindowKit.label(info, "Reward", 8, 52, 386, 12, "", MenuKit.TINY, Colors.Emerald)
	local tormentBtn = WindowKit.button(info, "Torment", 286, 4, 108, 16, "STANDARD", "Normal", MenuKit.TINY)
	local reasonLabel = WindowKit.label(info, "Reason", 210, 22, 184, 12, "", MenuKit.TINY, Colors.Crimson, Enum.TextXAlignment.Right)
	local startButton = WindowKit.button(info, "Start", WindowKit.WINDOW_W - 12 - 132, 10, 124, 52, "START", "Primary", MenuKit.TITLE)

	-- Final-attempt confirmation, over the window.
	local confirm = WindowKit.frame(layer, "FinalConfirm", 0, 0, WindowKit.W, WindowKit.H, Colors.Veil)
	confirm.BackgroundTransparency = 0.25
	confirm.Active = true
	confirm.ZIndex = 30
	confirm.Visible = false
	local confirmBox = MenuKit.panel(confirm, "Box", 140, 110, 360, 140, "FINAL ATTEMPT", Colors.Crimson)
	local confirmText = WindowKit.paragraph(confirmBox.frame, "Text", 14, 28, 332, 60, "", MenuKit.SMALL, Colors.Text)
	confirmText.TextXAlignment = Enum.TextXAlignment.Center
	local enterButton = WindowKit.button(confirmBox.frame, "Enter", 14, 100, 160, 26, "ENTER THE CASTLE", "Primary", MenuKit.SMALL)
	local notYetButton = WindowKit.button(confirmBox.frame, "NotYet", 186, 100, 160, 26, "NOT YET", "Normal", MenuKit.SMALL)

	type Stop = { holder: Frame, ring: Frame, art: Frame, press: TextButton, pulse: Tween?, spin: Tween? }
	local widgets: { [string]: Stop } = {}
	local function clearTweens()
		for _, widget in widgets do
			if widget.spin then widget.spin:Cancel() end
			if widget.pulse then widget.pulse:Cancel() end
		end
	end
	local function setRing(widget: Stop, visible: boolean)
		widget.ring.Visible = visible
		local spin = widget.spin
		if not spin then return end
		if visible and not GuiService.ReducedMotionEnabled then
			if spin.PlaybackState ~= Enum.PlaybackState.Playing then spin:Play() end
		else
			spin:Cancel()
			widget.ring.Rotation = 0
		end
	end
	local hoveredNode: string? = nil
	local drawnKey = ""
	local drawnPart = 0

	local self = {} :: Screen.Screen
	local snapshot: Snapshot? = nil
	local busy = false
	local selectedNode: string? = nil
	local selectedOption: string? = nil
	-- From the lineage snapshot. Nil until it loads (or without the server).
	local finalAttempt: { generation: number }? = nil
	local pendingCastle: { nodeId: string, optionId: string }? = nil
	local picker: PartSelect.Picker? = nil
	local expedition: { destroy: () -> () }? = nil
	local midCharPopup: { render: (Snapshot) -> (), setBusy: (boolean) -> (), destroy: () -> () }? = nil
	local alive = true

	local revealPart = PartSelect.takeReveal()
	if revealPart then
		PartSelect.reveal(layer, revealPart)
	end

	-- Reads the lineage ledger. Returns nil when it can't be reached.
	local function readFinalAttempt(): boolean?
		local client = if actions.isMock then nil else actions.lineage()
		if not client then
			return nil
		end
		local result = client:refresh()
		local lineage = client:snapshot()
		if not result.ok or not lineage then
			return nil
		end
		finalAttempt = if lineage.recoveryLedger.isFinalAttempt then { generation = lineage.generation } else nil
		return finalAttempt ~= nil
	end

	local function mapPayload(): MapTypes.ActMapView?
		local current = snapshot
		if current and current.scene.kind == "ActMap" then
			return current.scene.map
		end
		return nil
	end

	local function nodeById(view: MapTypes.ActMapView, id: string?): NodeView?
		for _, node in view.nodes do
			if node.id == id then
				return node
			end
		end
		return nil
	end

	local function spot(part: number, id: string): Vector2
		local layout = LAYOUTS[part] or LAYOUTS[1]
		local index = table.find(ORDER, id) or 1
		return layout[index]
	end

	local function revealed(view: MapTypes.ActMapView, node: NodeView): boolean
		return node.id ~= "Castle" or node.state ~= "Locked"
	end

	local function optionById(node: NodeView, id: string?): PlayOption?
		for _, option in node.playOptions do
			if option.id == id then
				return option
			end
		end
		return nil
	end

	-- The dotted trail; gold where the earlier stop is cleared.
	local function drawTrail(view: MapTypes.ActMapView)
		trail:ClearAllChildren()
		for _, node in view.nodes do
			if not revealed(view, node) then continue end
			for _, prereqId in node.prerequisites do
				local prereq = nodeById(view, prereqId)
				local from, to = spot(view.part, prereqId), spot(view.part, node.id)
				local color = if prereq and prereq.state == "Cleared" then Colors.Gold else Color3.fromRGB(92, 64, 40)
				local distance = (to - from).Magnitude
				local steps = math.floor(distance / 10)
				for step = 2, steps - 2 do
					local point = from:Lerp(to, step / steps)
					local dot = WindowKit.frame(trail, "Dot", math.floor(point.X) - 2, math.floor(point.Y) - 2, 4, 4, color)
					dot.BackgroundTransparency = if prereq and prereq.state == "Cleared" then 0 else 0.25
				end
			end
		end
	end

	-- A banner on a pole, drawn in frames.
	local function drawFlag(parent: Frame, color: Color3, cleared: boolean)
		WindowKit.frame(parent, "Pole", 8, 2, 3, FLAG - 4, Colors.Ink)
		WindowKit.frame(parent, "Cloth", 11, 3, 14, 12, color)
		WindowKit.frame(parent, "Notch", 21, 7, 4, 4, Color3.new(0, 0, 0)).BackgroundTransparency = 1
		WindowKit.frame(parent, "Base", 3, FLAG - 4, 14, 3, Colors.Ink)
		if cleared then
			local star = WindowKit.label(parent, "Star", 10, 1, 16, 14, "★", MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Center)
			star.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
		end
	end

	local function drawLandmark(parent: Frame, part: number, node: NodeView, color: Color3)
		local id, cell = PartArt.landmark(part, node.id)
		if id then
			local image = WindowKit.image(parent, "Landmark", 0, 0, LANDMARK, LANDMARK, id)
			if cell then
				image.ImageRectOffset = cell
				image.ImageRectSize = Vector2.new(PartArt.LANDMARK_CELL, PartArt.LANDMARK_CELL)
			end
			return
		end
		-- Until the landmark art is uploaded: a little tower in the Part's colour.
		local w = if node.id == "Castle" then 36 else 30
		local x = (LANDMARK - w) // 2
		WindowKit.frame(parent, "Body", x, 14, w, LANDMARK - 18, color)
		for i = 0, (w // 8) - 1 do
			WindowKit.frame(parent, `Crenel{i}`, x + 2 + i * 8, 8, 5, 6, color)
		end
		WindowKit.frame(parent, "Door", LANDMARK // 2 - 4, LANDMARK - 14, 8, 10, Colors.Ink)
		local outline = Instance.new("UIStroke")
		outline.Color = Colors.Ink
		outline.Thickness = 2
		outline.Parent = parent:FindFirstChild("Body") :: Frame
		WindowKit.label(parent, "Mark", 0, 18, LANDMARK, 14, if node.id == "Castle" then "C" else node.id, MenuKit.TINY, Colors.Text, Enum.TextXAlignment.Center)
	end

	local function redrawStops(view: MapTypes.ActMapView)
		local key = `{view.part}|`
		for _, node in view.nodes do
			key ..= `{node.id}:{node.state};`
		end
		if key == drawnKey then return end
		drawnKey = key
		clearTweens()
		stops:ClearAllChildren()
		widgets = {}
		drawTrail(view)
		local style = PartArt.style(view.part)
		for _, node in view.nodes do
			if not revealed(view, node) then continue end
			local isFlag = string.sub(node.id, 1, 1) == "F"
			local size = if isFlag then FLAG else LANDMARK
			local at = spot(view.part, node.id)
			local holder = WindowKit.frame(stops, node.id, at.X - size // 2, at.Y - size // 2, size, size)
			-- Spinning hand-drawn pixel circle highlight for hovered / selected stop.
			local ringSize = size + 14
			local ring = WindowKit.frame(holder, "Ring", size // 2, size // 2, ringSize, ringSize)
			ring.AnchorPoint = Vector2.new(0.5, 0.5)
			ring.ZIndex = 4
			local radius = ringSize / 2 - 2
			local dotCount = 12
			for d = 0, dotCount - 1 do
				local angle = (d / dotCount) * math.pi * 2
				local dx = math.round(ringSize / 2 + math.cos(angle) * radius) - 2
				local dy = math.round(ringSize / 2 + math.sin(angle) * radius) - 2
				local dotSize = if d % 3 == 0 then 4 else 3
				local dotColor = if d % 3 == 0 then Colors.GoldHi else Colors.Gold
				local dot = WindowKit.frame(ring, `Dot{d}`, dx, dy, dotSize, dotSize, dotColor)
				local dotStroke = Instance.new("UIStroke")
				dotStroke.Color = Colors.Ink
				dotStroke.Thickness = 1
				dotStroke.Parent = dot
			end
			ring.Visible = false
			local spin = TweenService:Create(ring, TweenInfo.new(3.2, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, false), { Rotation = 360 })
			local art = WindowKit.frame(holder, "Art", size // 2, size // 2, size, size)
			art.AnchorPoint = Vector2.new(0.5, 0.5)
			local artScale = Instance.new("UIScale")
			artScale.Parent = art
			local cleared = node.state == "Cleared"
			local locked = node.state == "Locked"
			local color = if cleared then Colors.Gold elseif locked then Color3.fromRGB(150, 128, 98) else style.color
			if isFlag then
				drawFlag(art, color, cleared)
			else
				drawLandmark(art, view.part, node, color)
				if cleared then
					local stars = WindowKit.label(holder, "Stars", 0, size - 10, size, 14, "★★★", MenuKit.SMALL, Colors.GoldHi, Enum.TextXAlignment.Center)
					stars.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
					stars.ZIndex = 3
				end
			end
			if locked then
				for _, child in art:GetDescendants() do
					if child:IsA("Frame") then child.BackgroundTransparency = math.max(child.BackgroundTransparency, 0.55) end
					if child:IsA("ImageLabel") then child.ImageTransparency = 0.55 end
					if child:IsA("TextLabel") then child.TextTransparency = 0.55 end
				end
			end
			local press = PixelUi.button(holder, "Press", -6, -6, size + 12, size + 12, "")
			press.ZIndex = 5
			local pulse = TweenService:Create(artScale, TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.12 })
			local stop: Stop = { holder = holder, ring = ring, art = art, press = press, pulse = pulse, spin = spin }
			widgets[node.id] = stop
			press.MouseEnter:Connect(function()
				hoveredNode = node.id
				setRing(stop, true)
				tip.Text = `{stopName(node.id)}  ·  {string.upper(node.label)}`
				tip.Size = UDim2.fromOffset(math.max(120, #tip.Text * 7), 14)
				tip.Position = UDim2.fromOffset(math.clamp(at.X - tip.Size.X.Offset // 2, 2, MAP_W - tip.Size.X.Offset - 2), math.max(2, at.Y - size // 2 - 18))
				tip.Visible = true
			end)
			press.MouseLeave:Connect(function()
				if hoveredNode == node.id then
					hoveredNode = nil
				end
				setRing(stop, selectedNode == node.id)
				tip.Visible = false
			end)
			press.Activated:Connect(function()
				if busy then return end
				selectedNode = node.id
				selectedOption = nil
				local current = snapshot
				if current then self:render(current) end
			end)
		end
	end

	local function defaultNode(view: MapTypes.ActMapView): string?
		for _, node in view.nodes do
			if node.state == "Available" then
				return node.id
			end
		end
		local last: string? = nil
		for _, node in view.nodes do
			if revealed(view, node) then last = node.id end
		end
		return last
	end

	local function defaultOption(node: NodeView): string?
		for _, option in node.playOptions do
			if option.legality.canUse then
				return option.id
			end
		end
		local first = node.playOptions[1]
		return if first then first.id else nil
	end

	local function openExpedition(view: MapTypes.ActMapView, node: NodeView, option: PlayOption)
		if expedition or not snapshot then return end
		local cur = assert(snapshot)
		local torment = cur.character.tormentLevel or 0
		expedition = PathChoiceOverlay.open(layer, {
			snapshot = cur,
			act = view.act,
			part = view.part,
			nodeId = node.id,
			nodeLabel = node.label,
			playOptionId = option.id,
			tormentLevel = torment,
			onInspectBuild = function()
				if midCharPopup or not snapshot then return end
				midCharPopup = CharacterWindow.open(layer, snapshot, {
					initialTab = "Gear",
					submit = actions.submit,
					toast = actions.toast,
					onClose = function()
						if midCharPopup then midCharPopup.destroy(); midCharPopup = nil end
					end,
				})
			end,
			onCancel = function()
				if expedition then expedition.destroy(); expedition = nil end
			end,
			onLaunch = function(req)
				if expedition then expedition.destroy(); expedition = nil end
				if req.stepKind == nil then PathChoiceOverlay.clearRun() end
				actions.submit({
					kind = "StartNode",
					nodeId = node.id,
					playOptionId = option.id,
					stepKind = req.stepKind,
					carryHpRatio = req.carryHpRatio,
					carryResolve = req.carryResolve,
					tormentLevel = torment,
				})
			end,
			toast = actions.toast,
		})
	end

	local function renderInfo(view: MapTypes.ActMapView)
		local node = nodeById(view, selectedNode)
		for id, widget in widgets do
			local isSel = id == selectedNode
			setRing(widget, isSel or id == hoveredNode)
			if widget.pulse then
				if isSel and not GuiService.ReducedMotionEnabled then
					widget.pulse:Play()
				else
					widget.pulse:Cancel()
					local sc = widget.art:FindFirstChildOfClass("UIScale")
					if sc then sc.Scale = 1 end
				end
			end
		end
		if not node then
			stopTitle.Text = "PICK A STOP"
			stopPlace.Text, stopFoe.Text, stopReward.Text, reasonLabel.Text = "", "", "", ""
			startButton.setStyle("Muted")
			return
		end
		if not optionById(node, selectedOption) then
			selectedOption = defaultOption(node)
		end
		local data = PartArt.data(view.part)
		local foe: string? = nil
		for _, entry in data.nodes do
			if entry.id == node.id then foe = entry.opponent end
		end
		stopTitle.Text = `{stopName(node.id)}  ·  {string.upper(node.label)}`
		stopPlace.Text = if node.state == "Cleared" then "CLEARED  ·  REPLAY FOR YEN" elseif node.state == "Locked" then "LOCKED" else "UP NEXT"
		stopPlace.TextColor3 = if node.state == "Cleared" then Colors.Emerald elseif node.state == "Locked" then Colors.Disabled else Colors.GoldHi
		stopFoe.Text = if foe and node.state ~= "Locked" then `FOE: {string.upper(foe)}` else "FOE: ???"
		local option = optionById(node, selectedOption)
		local torment = if snapshot then (snapshot.character.tormentLevel or 0) else 0
		local maxT = if snapshot then (snapshot.character.maxTormentLevel or 0) else 0
		tormentBtn.setText(if torment > 0 then `TORMENT {torment}` else "STANDARD")
		tormentBtn.setStyle(if torment > 0 then "Danger" elseif maxT > 0 then "Gold" else "Normal")
		local drops = CampaignDrops.possibleFor(view.act, node.id, torment)
		local dropParts = {}
		for i = 1, math.min(3, #drops) do
			table.insert(dropParts, `{string.upper(drops[i].label)} ({drops[i].chancePct}%)`)
		end
		local lootTag = if #dropParts > 0 then "DROPS: " .. table.concat(dropParts, " · ") else "LOOT: YEN · DROPS"
		if option then
			stopReward.Text = if option.levelsOnClear > 0
				then `+{option.levelsOnClear} LV FIRST CLEAR  ·  {lootTag}`
				else `REPLAY  ·  {lootTag}`
			stopReward.TextColor3 = if option.levelsOnClear > 0 then Colors.Emerald else Colors.Gold
			reasonLabel.Text = CampaignUi.reason(option.legality)
		else
			stopReward.Text = lootTag
			stopReward.TextColor3 = Colors.Muted
			reasonLabel.Text = "Clear the stop before this one first."
		end
		local ready = option ~= nil and option.legality.canUse and not busy
		startButton.setStyle(if ready then "Primary" else "Muted")
	end

	local function render(current: Snapshot)
		local view = mapPayload()
		if not view then
			return
		end
		if view.part ~= drawnPart then
			drawnPart = view.part
			selectedNode = nil
			local style = PartArt.style(view.part)
			title.Text = `PART {view.part}  ·  {string.upper(style.title)}`
			backdrop.Image = PartArt.thumbnail(view.part) or ""
			local art = PartArt.map(view.part)
			mapArt.Image = art or ""
			mapArt.Visible = art ~= nil
			paper.Visible = art == nil
		end
		redrawStops(view)
		if nodeById(view, selectedNode) == nil then
			selectedNode = defaultNode(view)
		end
		renderInfo(view)
		levelLabel.Text = `LV {current.character.level}   {current.character.yen} YEN`
		partsButton.setEnabled(not busy)
		hubButton.setEnabled(not busy)
	end

	-- Plain parchment for Parts whose map art isn't uploaded yet: a few
	-- darker patches so it doesn't read as an empty box.
	do
		local blots = {
			{ 20, 20, 140, 50 }, { 300, 10, 180, 40 }, { 60, 120, 120, 60 }, { 360, 140, 150, 50 }, { 200, 70, 90, 40 },
		}
		for i, blot in blots do
			local patch = WindowKit.frame(paper, `Patch{i}`, blot[1], blot[2], blot[3], blot[4], Color3.fromRGB(176, 140, 92))
			patch.BackgroundTransparency = 0.35
		end
	end

		tormentBtn.button.Activated:Connect(function()
			local cur = snapshot
			if busy or not cur then return end
			local maxT = cur.character.maxTormentLevel or 0
			if maxT <= 0 then
				actions.toast("Clear any Part Castle to unlock shared Torment Levels!")
				return
			end
			local curT = cur.character.tormentLevel or 0
			local nextT = (curT + 1) % (maxT + 1)
			actions.submit({ kind = "SetTormentLevel", level = nextT })
		end)

		startButton.button.Activated:Connect(function()
		local view = mapPayload()
		local node = if view then nodeById(view, selectedNode) else nil
		local option = if node then optionById(node, selectedOption) else nil
		if busy or not node or not option then
			return
		end
		if not option.legality.canUse then
			actions.toast(CampaignUi.reason(option.legality))
			return
		end
		if node.id == "Castle" and node.state ~= "Cleared" then
			busy = true
			local final = readFinalAttempt()
			busy = false
			if not alive then
				return
			end
			finalBanner.Visible = finalAttempt ~= nil
			if final then
				local generation = if finalAttempt then finalAttempt.generation else 0
				pendingCastle = { nodeId = node.id :: string, optionId = option.id }
				confirmText.Text = `NO RECOVERIES LEFT. IF THE PARTY FALLS IN THIS CASTLE, GENERATION {generation} ENDS `
					.. "AND YOUR HEIR STARTS OVER FROM THE BEGINNING."
				confirm.Visible = true
				return
			end
		end
		if node.id == "Castle" then
			PathChoiceOverlay.clearRun()
			local torment = if snapshot then (snapshot.character.tormentLevel or 0) else 0
			actions.submit({ kind = "StartNode", nodeId = node.id, playOptionId = option.id, tormentLevel = torment })
			return
		end
		openExpedition(view, node, option)
	end)

	enterButton.button.Activated:Connect(function()
		local castle = pendingCastle
		if busy or not castle then
			return
		end
		pendingCastle = nil
		confirm.Visible = false
		-- The server's final-attempt guard accepts only the confirmed option.
		actions.submit({ kind = "StartNode", nodeId = castle.nodeId, playOptionId = castle.optionId .. ":confirm" })
	end)
	notYetButton.button.Activated:Connect(function()
		pendingCastle = nil
		confirm.Visible = false
	end)

	task.spawn(function()
		readFinalAttempt()
		if alive then
			finalBanner.Visible = finalAttempt ~= nil
		end
	end)

	hubButton.button.Activated:Connect(function()
		if busy then
			return
		end
		actions.submit({ kind = "Navigate", destination = "Hub" })
	end)

	local function closePicker()
		local open = picker
		picker = nil
		if open then open.destroy() end
	end
	partsButton.button.Activated:Connect(function()
		local current = snapshot
		if busy or picker or not current or not current.parts then
			return
		end
		local view = mapPayload()
		picker = PartSelect.open(layer, {
			parts = current.parts,
			start = if view then view.part else current.focusPart,
			toast = actions.toast,
			onClose = closePicker,
			onPick = function(part: number)
				local view = mapPayload()
				if view and view.part == part then
					closePicker()
					PartSelect.takeReveal()
					PartSelect.reveal(layer, part)
					return
				end
				actions.submit({ kind = "OpenPart", part = part })
				closePicker()
				local picked = PartSelect.takeReveal()
				if picked and alive then
					PartSelect.reveal(layer, picked)
				end
			end,
		})
		local frameOf = layer:FindFirstChild("PartSelect")
		if frameOf and frameOf:IsA("Frame") then frameOf.ZIndex = 20 end
	end)

	function self.render(_self: Screen.Screen, current: Snapshot)
		if current.scene.kind ~= "ActMap" then
			return
		end
		snapshot = current
		render(current)
		if midCharPopup then midCharPopup.render(current) end
		local view = mapPayload()
		if view and not expedition and PathChoiceOverlay.hasActiveRun(view.act) then
			local n = nodeById(view, selectedNode)
			local o = if n then optionById(n, selectedOption) else nil
			if n and o and o.legality.canUse then
				openExpedition(view, n, o)
			end
		end
		local open = picker
		if open and current.parts then open.setParts(current.parts) end
	end

	function self.setBusy(_self: Screen.Screen, value: boolean)
		busy = value
		if midCharPopup then midCharPopup.setBusy(value) end
		local current = snapshot
		if current then
			render(current)
		end
	end

	function self.destroy(_self: Screen.Screen)
		alive = false
		clearTweens()
		closePicker()
		if expedition then expedition.destroy(); expedition = nil end
		if midCharPopup then midCharPopup.destroy(); midCharPopup = nil end
		frame:Destroy()
	end

	return self
end

return ActMapScreen
