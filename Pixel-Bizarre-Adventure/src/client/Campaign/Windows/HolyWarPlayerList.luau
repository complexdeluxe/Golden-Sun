--!strict
-- Holy War X-inspired custom top-right Player List replacing Roblox's default CoreGui leaderboard.
-- Shows each player in the server as a compact dark-gold ornate card:
--   - Avatar thumbnail inside their tiered LevelFrame
--   - Guild/Gang crest + name strictly for real Guild members; solo / unaffiliated
--     players show ONLY their username cleanly centered along X & Y (no clan/bloodline, no placeholder "X")
--   - Quick Party invite (+P) button for other players & click-to-inspect

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local LevelFrame = require(script.Parent.LevelFrame)
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local PlayerAttributes = require(ReplicatedStorage.Shared.Contracts.PlayerAttributes)

local Colors = MenuKit.Colors

local HolyWarPlayerList = {}

export type Options = {
	getLocalLevel: () -> number,
	getLocalClan: () -> string?,
	topY: number?,
	toast: (message: string) -> (),
	onInspect: ((player: Player) -> ())?,
}

export type Handle = {
	refresh: () -> (),
	setTopY: (y: number) -> (),
	destroy: () -> (),
}

local function sendPartyInvite(target: Player): boolean
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local folder = (if shared then shared:FindFirstChild(Remote.Party.FolderName) else nil)
		or ReplicatedStorage:FindFirstChild(Remote.Party.FolderName)
	local rf = if folder then folder:FindFirstChild(Remote.Party.SubmitPartyAction.name) else nil
	if not rf or not rf:IsA("RemoteFunction") then
		return false
	end
	local ok, res = pcall(function()
		return rf:InvokeServer({ kind = "Invite", targetId = target.UserId })
	end)
	return ok and type(res) == "table" and (res :: any).ok == true
end

function HolyWarPlayerList.mount(parent: Instance, options: Options): Handle
	-- Permanently hide the default Roblox top-right PlayerList.
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end)

	local layer = PixelUi.frame(parent, "HolyWarPlayerList", 0, 0, 640, 360)
	layer.ZIndex = 45
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = layer

	-- Compact scrollable top-right stack below Server Age header, capped at 4 visible cards.
	local panelW = 132
	local rowH = 22
	local rowGap = 3
	local maxVisibleRows = 4
	local scrollH = maxVisibleRows * rowH + (maxVisibleRows - 1) * rowGap + 2
	local headerY = options.topY or 62

	local header = PixelUi.frame(layer, "Header", 640 - panelW - 6, headerY, panelW, 14, Color3.fromRGB(26, 18, 44))
	header.ZIndex = 46
	local headerStroke = Instance.new("UIStroke")
	headerStroke.Color = Colors.Border
	headerStroke.Thickness = 1
	headerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	headerStroke.Parent = header
	local headerTitle = MenuKit.label(header, "Title", 5, 0, panelW - 26, 14, "PLAYERS", MenuKit.TINY, Colors.GoldHi)
	headerTitle.ZIndex = 47
	local collapseBtn = PixelUi.button(header, "Collapse", panelW - 18, 1, 16, 12, "-")
	collapseBtn.FontFace = PixelUi.FONT
	collapseBtn.TextSize = 8
	collapseBtn.TextColor3 = Colors.GoldHi
	collapseBtn.BackgroundColor3 = Color3.fromRGB(46, 30, 74)
	collapseBtn.BackgroundTransparency = 0
	collapseBtn.ZIndex = 48

	local container = Instance.new("ScrollingFrame")
	container.Name = "Cards"
	container.Position = UDim2.fromOffset(640 - panelW - 6, headerY + 16)
	container.Size = UDim2.fromOffset(panelW, scrollH)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ScrollBarThickness = 3
	container.ScrollBarImageColor3 = Colors.Lavender
	container.ScrollingDirection = Enum.ScrollingDirection.Y
	container.CanvasSize = UDim2.new()
	container.AutomaticCanvasSize = Enum.AutomaticSize.Y
	container.ClipsDescendants = true
	container.ZIndex = 45
	container.Parent = layer
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, rowGap)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	list.Parent = container

	local collapsed = false
	collapseBtn.Activated:Connect(function()
		collapsed = not collapsed
		container.Visible = not collapsed
		collapseBtn.Text = if collapsed then "+" else "-"
	end)

	local cards: { [Player]: Frame } = {}
	local conns: { RBXScriptConnection } = {}
	local destroyed = false

	local function buildCard(player: Player, order: number): Frame
		local isLocal = player == Players.LocalPlayer
		local lvAttr = player:GetAttribute(PlayerAttributes.Level)
		local lv = if isLocal then options.getLocalLevel() elseif type(lvAttr) == "number" then lvAttr else 1
		local guildAttr = if isLocal then (player:GetAttribute(PlayerAttributes.Guild) or options.getLocalClan()) else player:GetAttribute(PlayerAttributes.Guild)
		local guild = if type(guildAttr) == "string" and guildAttr ~= "" then string.upper(guildAttr) else nil

		-- Compact dark ornate metallic bar (~20% smaller, scrollable after 4 players)
		local card = PixelUi.frame(container, `Plr_{player.UserId}`, 0, 0, panelW - 4, rowH, Color3.fromRGB(22, 16, 36))
		card.LayoutOrder = order
		card.ZIndex = 46
		local stroke = Instance.new("UIStroke")
		stroke.Color = if isLocal then Colors.Gold else Colors.Border
		stroke.Thickness = 1
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = card

		PixelUi.frame(card, "TrimTop", 0, 0, panelW - 4, 1, Color3.fromRGB(168, 128, 62)).ZIndex = 47
		PixelUi.frame(card, "TrimBot", 0, rowH - 1, panelW - 4, 1, Color3.fromRGB(84, 58, 118)).ZIndex = 47

		-- Avatar box with LevelFrame border
		local avatarBox = PixelUi.frame(card, "Avatar", 2, 2, 18, 18, Colors.Input)
		avatarBox.ZIndex = 48
		local avatarImg = Instance.new("ImageLabel")
		avatarImg.Name = "Thumb"
		avatarImg.BackgroundTransparency = 1
		avatarImg.Size = UDim2.fromScale(1, 1)
		avatarImg.ZIndex = 48
		avatarImg.Parent = avatarBox
		task.spawn(function()
			local ok, thumb = pcall(function()
				return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
			end)
			if ok and thumb and avatarImg.Parent then
				avatarImg.Image = thumb
			end
		end)
		LevelFrame.apply(avatarBox, lv, 50)

		local dispName = string.upper(string.sub(player.DisplayName, 1, 11))
		if guild then
			local emblem = PixelUi.frame(card, "GuildEmblem", 23, 4, 12, 14, Color3.fromRGB(34, 24, 54))
			emblem.ZIndex = 48
			local emblemStroke = Instance.new("UIStroke")
			emblemStroke.Color = Colors.Gold
			emblemStroke.Thickness = 1
			emblemStroke.Parent = emblem
			local emblemTxt = MenuKit.label(emblem, "Icon", 0, 0, 12, 14, string.sub(guild, 1, 1), 7, Colors.GoldHi, Enum.TextXAlignment.Center)
			emblemTxt.ZIndex = 49

			local topLine = MenuKit.label(card, "Guild", 38, 1, 62, 9, guild, 7, Colors.Lavender)
			topLine.ZIndex = 48
			local nameLine = MenuKit.label(card, "Name", 38, 10, 62, 11, dispName, 7, if isLocal then Colors.GoldHi else Colors.Text)
			nameLine.ZIndex = 48
		else
			-- Solo / unaffiliated player: ONLY centered username along X & Y
			local nameLine = MenuKit.label(card, "Name", 22, 0, 76, rowH, dispName, 8, if isLocal then Colors.GoldHi else Colors.Text, Enum.TextXAlignment.Center)
			nameLine.TextYAlignment = Enum.TextYAlignment.Center
			nameLine.ZIndex = 48
		end

		-- Level pill on right (never truncates) + Party invite button for other players
		local lvTag = MenuKit.label(card, "Lv", panelW - 34, 1, 28, 9, `LV{lv}`, 7, Colors.Gold, Enum.TextXAlignment.Right)
		lvTag.TextTruncate = Enum.TextTruncate.None
		lvTag.ZIndex = 48

		if not isLocal then
			local partyBtn = PixelUi.button(card, "Invite", panelW - 24, 11, 17, 9, "+P")
			partyBtn.FontFace = PixelUi.FONT
			partyBtn.TextSize = 7
			partyBtn.TextColor3 = Colors.GoldHi
			partyBtn.BackgroundColor3 = Color3.fromRGB(48, 32, 82)
			partyBtn.BackgroundTransparency = 0
			partyBtn.ZIndex = 51
			partyBtn.Activated:Connect(function()
				task.spawn(function()
					local sent = sendPartyInvite(player)
					options.toast(if sent then `Party invite sent to {player.DisplayName}!` else `Invite requested for {player.DisplayName}.`)
				end)
			end)
		end

		local inspectHit = PixelUi.button(card, "InspectHit", 0, 0, panelW - 26, rowH, "")
		inspectHit.ZIndex = 49
		inspectHit.Activated:Connect(function()
			if options.onInspect then
				options.onInspect(player)
			else
				options.toast(if guild then `{player.DisplayName} [{guild}]  ·  LV {lv}` else `{player.DisplayName}  ·  LV {lv}`)
			end
		end)

		return card
	end

	local function rebuild()
		if destroyed then return end
		for _, frame in cards do
			frame:Destroy()
		end
		table.clear(cards)
		local listPlayers = Players:GetPlayers()
		headerTitle.Text = `PLAYERS ({#listPlayers})`
		table.sort(listPlayers, function(a, b)
			if a == Players.LocalPlayer then return true end
			if b == Players.LocalPlayer then return false end
			return a.DisplayName < b.DisplayName
		end)
		for i, player in listPlayers do
			cards[player] = buildCard(player, i)
		end
	end

	local function watchPlayer(player: Player)
		table.insert(conns, player:GetAttributeChangedSignal(PlayerAttributes.Level):Connect(rebuild))
		table.insert(conns, player:GetAttributeChangedSignal(PlayerAttributes.Guild):Connect(rebuild))
	end
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	table.insert(conns, Players.PlayerAdded:Connect(function(player)
		watchPlayer(player)
		rebuild()
	end))
	table.insert(conns, Players.PlayerRemoving:Connect(function()
		task.defer(rebuild)
	end))
	rebuild()

	return {
		refresh = rebuild,
		setTopY = function(y: number)
			header.Position = UDim2.fromOffset(640 - panelW - 6, y)
			container.Position = UDim2.fromOffset(640 - panelW - 6, y + 16)
		end,
		destroy = function()
			destroyed = true
			for _, c in conns do
				c:Disconnect()
			end
			layer:Destroy()
		end,
	}
end

return HolyWarPlayerList
