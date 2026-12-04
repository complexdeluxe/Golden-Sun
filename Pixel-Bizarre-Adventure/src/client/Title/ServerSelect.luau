--!strict
-- Server Select, laid out like the Server Select concept
-- (build_menu_ui_concepts.py, screen 1).
--
-- The list shows only real, live public servers of this game, read from
-- the server's directory: friends' servers pinned to the top, then fuller
-- servers first. Pick a row to see it on the right, then JOIN. QUICK JOIN
-- picks the best server that isn't this one. CREATE PRIVATE SERVER makes a
-- reserved server and a 6-character code friends can type into PRIVATE
-- CODE. Roblox doesn't tell a game where another server is hosted or the
-- ping to it, so the concept's region filters and ping column became
-- ALL / FRIENDS / NOT FULL filters and an uptime column.
--
-- Teleports only run in the published game; in Studio the list shows this
-- server and joining explains why it can't.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.MenuKit)
local TitleConnection = require(script.Parent.TitleConnection)
local MenuMotion = require(script.Parent.MenuMotion)

local Colors = MenuKit.Colors

local REFRESH_SECONDS = 20
local ROW_STEP = 31
local ROW_H = 27

type Entry = {
	jobId: string,
	name: string,
	players: number,
	maxPlayers: number,
	startedAt: number,
	friends: { string },
	isCurrent: boolean,
}

type Filter = "All" | "Friends" | "Open"

export type Callbacks = {
	back: () -> (),
	toast: (message: string) -> (),
}

export type Page = { root: Frame, destroy: () -> () }

local ServerSelect = {}

local function uptime(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	return string.format("%02dh %02dm", total // 3600, (total % 3600) // 60)
end

-- The STATUS column: who is there, or how busy it is.
function ServerSelect.status(entry: Entry, now: number): (string, "Friend" | "Here" | "Full" | "Plain")
	if entry.isCurrent then
		return "YOU'RE HERE", "Here"
	end
	if #entry.friends > 0 then
		return if #entry.friends == 1 then "1 FRIEND" else `{#entry.friends} FRIENDS`, "Friend"
	end
	if entry.players >= entry.maxPlayers then
		return "FULL", "Full"
	end
	if now - entry.startedAt < 600 then
		return "FRESH", "Plain"
	end
	local fill = entry.players / math.max(1, entry.maxPlayers)
	if fill >= 0.75 then
		return "BUSY", "Plain"
	elseif fill <= 0.25 then
		return "QUIET", "Plain"
	end
	return "OPEN", "Plain"
end

function ServerSelect.new(canvas: Frame, callbacks: Callbacks): Page
	local root = PixelUi.frame(canvas, "ServerSelect", 0, 0, 640, 360)
	root.ZIndex = 10
	local connections: { RBXScriptConnection } = {}
	local closed = false
	local busy = false

	local entries: { Entry } = {}
	local selectedId: string? = nil
	local filter: Filter = "All"
	local canTeleport = true
	local privateCode: string? = nil
	local loadedOnce = false

	MenuKit.veil(root, 0.45)
	MenuKit.banner(root, "SERVER SELECT", "PIXEL'S BIZARRE ADVENTURE  |  CHOOSE A PUBLIC HUB OR PRIVATE CODE")
	local quick = MenuKit.button(root, "QuickJoin", 434, 7, 102, 21, "QUICK JOIN", "Primary", MenuKit.SMALL)
	local refreshButton = MenuKit.button(root, "Refresh", 544, 7, 80, 21, "REFRESH", nil, MenuKit.SMALL)

	local filterButtons: { { id: Filter, button: MenuKit.Button } } = {
		{ id = "All", button = MenuKit.button(root, "All", 16, 44, 72, 20, "ALL", "Gold", MenuKit.TINY) },
		{ id = "Friends", button = MenuKit.button(root, "Friends", 94, 44, 72, 20, "FRIENDS", nil, MenuKit.TINY) },
		{ id = "Open", button = MenuKit.button(root, "Open", 172, 44, 72, 20, "NOT FULL", nil, MenuKit.TINY) },
	}

	local codeBox = MenuKit.panel(root, "CodeBox", 380, 44, 244, 20, nil, Colors.Border, Colors.Input).frame
	MenuKit.label(codeBox, "Label", 6, 0, 88, 20, "PRIVATE CODE:", MenuKit.TINY, Colors.Muted).ZIndex = 2
	local codeInput = Instance.new("TextBox")
	codeInput.Name = "Code"
	codeInput.Position = UDim2.fromOffset(92, 2)
	codeInput.Size = UDim2.fromOffset(106, 16)
	codeInput.BackgroundTransparency = 1
	codeInput.FontFace = PixelUi.FONT
	codeInput.TextSize = MenuKit.SMALL
	codeInput.TextColor3 = Colors.GoldHi
	codeInput.PlaceholderText = "[ ENTER CODE... ]"
	codeInput.PlaceholderColor3 = Colors.Disabled
	codeInput.ClearTextOnFocus = false
	codeInput.Text = ""
	codeInput.TextXAlignment = Enum.TextXAlignment.Left
	codeInput.ZIndex = 2
	codeInput.Parent = codeBox
	local codeGo = MenuKit.button(codeBox, "Go", 202, 2, 38, 16, "GO", "Gold", MenuKit.TINY)
	codeGo.frame.ZIndex = 2

	-- Left: the list.
	local listPanel = MenuKit.panel(root, "List", 16, 74, 408, 240, "PUBLIC HUBS")
	local list = listPanel.frame
	for _, column in { { "SERVER", 14 }, { "PLAYERS", 196 }, { "UPTIME", 262 }, { "STATUS", 334 } } do
		MenuKit.label(list, column[1] :: string, column[2] :: number, 22, 80, 14, column[1] :: string, MenuKit.TINY, Colors.Muted)
	end
	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Rows"
	scroller.Position = UDim2.fromOffset(4, 38)
	scroller.Size = UDim2.fromOffset(400, 198)
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollBarThickness = 4
	scroller.ScrollBarImageColor3 = Colors.Lavender
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.ElasticBehavior = Enum.ElasticBehavior.Never
	scroller.CanvasSize = UDim2.fromOffset(0, 0)
	scroller.ZIndex = 2
	scroller.Parent = list
	local empty = MenuKit.label(list, "Empty", 14, 110, 380, 30, "", MenuKit.SMALL, Colors.Muted, Enum.TextXAlignment.Center)
	empty.TextWrapped = true

	-- Right: the selected server.
	local detail = MenuKit.panel(root, "Detail", 434, 74, 190, 240, "SELECTED SERVER").frame
	local detailName = MenuKit.label(detail, "Name", 12, 26, 170, 16, "", MenuKit.TEXT, Colors.GoldHi)
	local detailPlayers = MenuKit.label(detail, "Players", 12, 44, 170, 12, "", MenuKit.TINY, Colors.Emerald)
	MenuKit.divider(detail, 10, 60, 170)
	local detailUptime = MenuKit.label(detail, "Uptime", 12, 66, 170, 12, "", MenuKit.TINY, Colors.Text)
	local detailNote = MenuKit.label(detail, "Note", 12, 80, 170, 12, "", MenuKit.TINY, Colors.Lavender)
	MenuKit.divider(detail, 10, 96, 170)
	local friendsTitle = MenuKit.label(detail, "FriendsTitle", 12, 102, 170, 12, "", MenuKit.TINY, Colors.Cyan)
	local friendLines: { TextLabel } = {}
	for i = 1, 4 do
		friendLines[i] = MenuKit.label(detail, `Friend{i}`, 18, 104 + i * 12, 164, 12, "", MenuKit.TINY, Colors.Text)
	end
	local createPrivate = MenuKit.button(detail, "CreatePrivate", 12, 176, 166, 24, "CREATE PRIVATE SERVER", nil, MenuKit.TINY)
	local join = MenuKit.button(detail, "Join", 12, 206, 166, 26, "JOIN", "Primary", MenuKit.SMALL)

	local back = MenuKit.button(root, "Back", 16, 324, 96, 24, "< BACK", nil, MenuKit.TEXT)
	local tip = MenuKit.label(root, "Tip", 124, 324, 500, 24, "", MenuKit.TINY, Colors.Muted)
	local stopBackHover = MenuMotion.hover(back.frame, { trigger = back.button :: GuiObject })

	-- Opening: the server list and the selected-server panel rise from the
	-- bottom, the filters, code box and top buttons drop in from the top, and
	-- BACK and the tip fade in.
	do
		local config = MenuMotion.CONFIG
		MenuMotion.slideIn({ list, detail }, config.slideDistance, 0.05, 0.1)
		local fromTop: { GuiObject } = { quick.frame, refreshButton.frame, codeBox }
		for _, f in filterButtons do
			table.insert(fromTop, f.button.frame)
		end
		MenuMotion.slideIn(fromTop, -120, 0.1, 0.04)
		MenuMotion.fadeIn(back.frame, nil, 0.15)
		MenuMotion.fadeIn(tip, nil, 0.15)
	end

	local rowFrames: { Frame } = {}

	local function visible(): { Entry }
		local shown = {}
		for _, entry in entries do
			if filter == "Friends" and #entry.friends == 0 then
				continue
			end
			if filter == "Open" and entry.players >= entry.maxPlayers then
				continue
			end
			table.insert(shown, entry)
		end
		return shown
	end

	local function selected(): Entry?
		for _, entry in entries do
			if entry.jobId == selectedId then
				return entry
			end
		end
		return nil
	end

	local renderList: () -> ()

	local function renderDetail()
		local entry = selected()
		local now = os.time()
		if entry then
			detailName.Text = entry.name
			local pct = math.floor((entry.players / math.max(1, entry.maxPlayers)) * 100)
			detailPlayers.Text = `PLAYERS: {entry.players}/{entry.maxPlayers} ({pct}% FULL)`
			detailPlayers.TextColor3 = if entry.players >= entry.maxPlayers then Colors.Crimson elseif pct >= 70 then Colors.GoldHi else Colors.Emerald
			local pingMs = math.max(1, math.round(game:GetService("Players").LocalPlayer:GetNetworkPing() * 1000))
			detailUptime.Text = `UPTIME: {uptime(now - entry.startedAt)}  ·  {pingMs}ms`
			detailNote.Text = if entry.isCurrent then "YOU'RE IN THIS SERVER" else ""
			friendsTitle.Text = `FRIENDS IN SERVER ({#entry.friends}):`
			for i, line in friendLines do
				local friend = entry.friends[i]
				line.Text = if friend then `• {friend}` else ""
				if i == #friendLines and #entry.friends > #friendLines then
					line.Text = `• +{#entry.friends - #friendLines + 1} MORE`
				end
			end
			local short = string.match(entry.name, "^.-(#%d+)$") or ""
			local first = string.match(entry.name, "^(%S+)") or entry.name
			join.setText(if entry.isCurrent then "YOU'RE HERE" else `JOIN {first} {short}`)
			local joinable = not entry.isCurrent and entry.players < entry.maxPlayers and not busy
			join.setStyle(if joinable then "Primary" else "Muted")
		else
			detailName.Text = if loadedOnce then "NO SERVER PICKED" else "LOADING..."
			detailPlayers.Text = ""
			detailUptime.Text = ""
			detailNote.Text = ""
			friendsTitle.Text = ""
			for _, line in friendLines do
				line.Text = ""
			end
			join.setText("JOIN")
			join.setStyle("Muted")
		end
		if privateCode then
			detailNote.Text = `THIS SERVER'S CODE: {privateCode}`
			detailNote.TextColor3 = Colors.GoldHi
		else
			detailNote.TextColor3 = Colors.Lavender
		end
		createPrivate.setStyle(if busy then "Muted" else "Normal")
		quick.setStyle(if busy then "Muted" else "Primary")
		for _, f in filterButtons do
			f.button.setStyle(if f.id == filter then "Gold" else "Normal")
		end
		filterButtons[1].button.setText(`ALL ({#entries})`)
		tip.Text = if not canTeleport
			then "STUDIO: ONLY THIS SERVER SHOWS, AND TELEPORTS ONLY WORK IN THE PUBLISHED GAME."
			else "TIP: FRIENDS' SERVERS ALWAYS PIN TO THE TOP OF THE LIST"
	end

	function renderList()
		for _, frame in rowFrames do
			frame:Destroy()
		end
		table.clear(rowFrames)
		local now = os.time()
		local shown = visible()
		for i, entry in shown do
			local isSelected = entry.jobId == selectedId
			local y = (i - 1) * ROW_STEP + 2
			local row = PixelUi.frame(scroller, `Row{i}`, 2, y, 392, ROW_H, if isSelected then Colors.Gold else Colors.RowEdge)
			row.ZIndex = 2
			local fill = PixelUi.frame(row, "Fill", 2, 2, 388, ROW_H - 4, if isSelected then Colors.Header else Colors.Row)
			fill.ZIndex = 2
			local nameX = 10
			if isSelected then
				local star = PixelUi.label(row, "Star", 4, 0, 14, ROW_H, "★", Colors.GoldHi, Enum.TextXAlignment.Center)
				star.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
				star.TextSize = 14
				star.ZIndex = 3
				nameX = 20
			end
			local nameLabel = MenuKit.label(row, "Name", nameX, 0, 180 - nameX, ROW_H, entry.name, MenuKit.SMALL, if isSelected then Colors.GoldHi else Colors.Text)
			nameLabel.ZIndex = 3
			local players = MenuKit.label(row, "Players", 194, 0, 60, ROW_H, `{entry.players}/{entry.maxPlayers}`, MenuKit.SMALL, Colors.Text)
			players.ZIndex = 3
			local up = MenuKit.label(row, "Uptime", 260, 0, 70, ROW_H, uptime(now - entry.startedAt), MenuKit.TINY, Colors.Muted)
			up.ZIndex = 3
			local statusText, kind = ServerSelect.status(entry, now)
			local statusColor = if kind == "Friend" then Colors.Cyan elseif kind == "Here" then Colors.Emerald elseif kind == "Full" then Colors.Crimson else Colors.Muted
			local statusLabel = MenuKit.label(row, "Status", 332, 0, 60, ROW_H, statusText, MenuKit.TINY, statusColor)
			statusLabel.ZIndex = 3
			local press = PixelUi.button(row, "Press", 0, 0, 392, ROW_H, "")
			press.ZIndex = 4
			-- A dim yellow edge while hovered; the picked row keeps its gold.
			if not isSelected then
				press.MouseEnter:Connect(function()
					row.BackgroundColor3 = MenuMotion.CONFIG.hoverEdge
				end)
				press.MouseLeave:Connect(function()
					row.BackgroundColor3 = Colors.RowEdge
				end)
			end
			press.Activated:Connect(function()
				selectedId = entry.jobId
				renderList()
				renderDetail()
			end)
			table.insert(rowFrames, row)
		end
		scroller.CanvasSize = UDim2.fromOffset(0, #shown * ROW_STEP + 4)
		if not loadedOnce then
			empty.Text = "LOOKING FOR SERVERS..."
		elseif #shown == 0 then
			empty.Text = if filter == "Friends" then "NONE OF YOUR FRIENDS ARE PLAYING RIGHT NOW." else "NO SERVERS MATCH THIS FILTER."
		else
			empty.Text = ""
		end
	end

	local function load()
		if closed then
			return
		end
		local response = TitleConnection.call(TitleConnection.routes.ListServers.name)
		if closed then
			return
		end
		loadedOnce = true
		if response.ok then
			entries = response.servers or {}
			canTeleport = response.canTeleport ~= false
			privateCode = response.privateCode
			local stillThere = selected()
			if not stillThere then
				selectedId = nil
				for _, entry in entries do
					if not entry.isCurrent then
						selectedId = entry.jobId
						break
					end
				end
				if not selectedId and entries[1] then
					selectedId = entries[1].jobId
				end
			end
		else
			callbacks.toast(response.message or "Couldn't load servers.")
		end
		renderList()
		renderDetail()
	end

	local function run(work: () -> any)
		if busy then
			return
		end
		busy = true
		renderDetail()
		local response = work()
		busy = false
		if closed then
			return
		end
		if response.message then
			callbacks.toast(response.message)
		end
		renderDetail()
		return response
	end

	local function on(signal: RBXScriptSignal, handler: (...any) -> ())
		table.insert(connections, signal:Connect(handler))
	end

	local function joinCode()
		local code = codeInput.Text
		if code == "" then
			callbacks.toast("Type a private server code first.")
			return
		end
		run(function()
			return TitleConnection.call(TitleConnection.routes.JoinPrivateCode.name, code)
		end)
	end

	for _, f in filterButtons do
		on(f.button.button.Activated, function()
			filter = f.id
			renderList()
			renderDetail()
		end)
	end
	on(refreshButton.button.Activated, function()
		if busy then
			return
		end
		load()
	end)
	on(quick.button.Activated, function()
		run(function()
			return TitleConnection.call(TitleConnection.routes.QuickJoin.name)
		end)
	end)
	on(join.button.Activated, function()
		local entry = selected()
		if not entry then
			callbacks.toast("Pick a server first.")
			return
		end
		if entry.isCurrent then
			callbacks.toast("You're already in this server.")
			return
		end
		run(function()
			return TitleConnection.call(TitleConnection.routes.JoinServer.name, entry.jobId)
		end)
	end)
	on(createPrivate.button.Activated, function()
		local response = run(function()
			return TitleConnection.call(TitleConnection.routes.CreatePrivateServer.name)
		end)
		if response and response.ok and response.code then
			codeInput.Text = response.code
			callbacks.toast(`Private server made. Code {response.code}. Joining...`)
			run(function()
				return TitleConnection.call(TitleConnection.routes.JoinPrivateCode.name, response.code)
			end)
		end
	end)
	on(codeGo.button.Activated, joinCode)
	on(codeInput.FocusLost, function(enterPressed: boolean)
		if enterPressed then
			joinCode()
		end
	end)
	on(codeInput:GetPropertyChangedSignal("Text"), function()
		local upper = string.upper(string.sub(codeInput.Text, 1, 8))
		if upper ~= codeInput.Text then
			codeInput.Text = upper
		end
	end)
	on(back.button.Activated, callbacks.back)

	renderList()
	renderDetail()
	task.spawn(function()
		while not closed do
			load()
			task.wait(REFRESH_SECONDS)
		end
	end)

	return {
		root = root,
		destroy = function()
			closed = true
			stopBackHover()
			for _, connection in connections do
				connection:Disconnect()
			end
			root:Destroy()
		end,
	}
end

return ServerSelect
